import fs from 'node:fs';
import {parse} from '@babel/parser';
import traverse from '@babel/traverse';
const ast=parse(fs.readFileSync('src/AccountingDashboard.jsx','utf8'),{sourceType:'module',plugins:['jsx']});
traverse(ast,{JSXText(path){const value=path.node.value.replace(/\s+/g,' ').trim();if(value)console.log('TEXT',value)},TemplateLiteral(path){if(path.node.quasis.some(q=>/[ăâđêôơư\u1ea0-\u1ef9]/.test(q.value.cooked)))console.log('TEMPLATE',path.toString())}});
